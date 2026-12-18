from django.contrib import admin
from django.urls import include, path
from django.views.generic import RedirectView
from drf_spectacular.views import SpectacularAPIView, SpectacularSwaggerView

from core.health import HealthView

urlpatterns = [
    # Aplicação é só a API: a raiz abre a documentação (Swagger)
    path('', RedirectView.as_view(pattern_name='swagger-ui', permanent=False), name='root'),
    path('admin/', admin.site.urls),
    path('api/health/', HealthView.as_view(), name='health'),
    path('api/schema/', SpectacularAPIView.as_view(), name='schema'),
    path('api/doc/', SpectacularSwaggerView.as_view(url_name='schema'), name='swagger-ui'),
    path('api/auth/', include('accounts.urls')),
    path('api/movie/', include('movie.urls')),
    path('api/showtime/', include('showtime.urls')),
    path('api/order/', include('order.urls')),
]
